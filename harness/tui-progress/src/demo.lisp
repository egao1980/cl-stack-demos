;;;; tui-protocol 0.3.0's tqdm- and rich-shaped widgets, without a terminal:
;;;; progress lines on a plain stream, FORMAT-METER strings, PRINT-TABLE at
;;;; two widths and a PROGRESS-GROUP drawn on a canvas. RUN-DEMOS returns NIL
;;;; when a check differs or a section stops on an error.

(in-package #:harness-demos-tui-progress)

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

(defun lines-of (text)
  (with-input-from-string (s text)
    (loop for line = (read-line s nil) while line collect line)))

(defun show (lines &optional (prefix "  | "))
  (dolist (l lines) (out "~a~a~%" prefix l)))

(defun fake-clock ()
  "→ (values clock advance): a clock function and (lambda (seconds)) moving it."
  (let ((now 0))
    (values (lambda () now) (lambda (dt) (incf now dt)))))

;;; 1. do-progress on a stream that is not a TTY ------------------------------

(defun demo-plain-stream ()
  (multiple-value-bind (clock advance) (fake-clock)
    (let* ((files '("a.txt" "b.txt" "c.txt" "d.txt" "e.txt" "f.txt" "g.txt" "h.txt"))
           (tty nil)
           (text (with-output-to-string (s)
                   (setf tty (interactive-stream-p s))
                   (w:do-progress (f files :description "copy" :stream s :clock clock
                                           :smoothing 0)
                     (declare (ignorable f))
                     (funcall advance 1/2))))   ; each file "takes" 0.5 s
           (lines (lines-of text)))
      (out "  (do-progress (f 8-files :description \"copy\" :stream s :clock fake) ...)~%")
      (out "  S is a string stream (interactive-stream-p: ~s); each file takes 0.5 s on a~%" tty)
      (out "  fake clock. Plain lines, at most one a second, no \\r and no escapes:~%")
      (show lines)
      (out "  (the 100% line twice: the update at 4.0 s draws it, then the close does;~%")
      (out "   tqdm writes both too, \\r-separated)~%")
      (check (notany (lambda (l) (or (find #\Return l) (find (code-char 27) l))) lines)
             t "no CR or ESC")
      (check (car (last lines))
             "copy: 100%|██████████| 8/8 [00:04<00:00,  2.00it/s]" "final line"))))

;;; 2. format-meter ----------------------------------------------------------

(defparameter *meters*
  ;; label, arguments, expected: tqdm 4.70.1's tqdm.format_meter on the same
  ;; arguments (uv run --with tqdm==4.70.1 python, recorded 2026-12-08)
  '(("42 of 100 in 3.36 s"         (42 100 3.36 :prefix "copy")
     "copy:  42%|████▏     | 42/100 [00:03<00:04, 12.50it/s]")
    ("ASCII bar"                   (42 100 3.36 :prefix "copy" :ascii t)
     "copy:  42%|####2     | 42/100 [00:03<00:04, 12.50it/s]")
    ("unknown total"               (42 nil 3.36)
     "42it [00:03, 12.50it/s]")
    ("bytes, SI 1024"              (3500000 10000000 7 :unit "B" :unit-scale t :unit-divisor 1024)
     " 35%|███▌      | 3.34M/9.54M [00:07<00:13, 500kB/s]")
    ("slow: s/it"                  (3 10 12)
     " 30%|███       | 3/10 [00:12<00:28,  4.00s/it]")
    ("fixed width :ncols 60"       (42 100 3.36 :prefix "copy" :ncols 60)
     "copy:  42%|██████▋         | 42/100 [00:03<00:04, 12.50it/s]")
    ("hours"                       (500 1000 4000 :prefix "train")
     "train:  50%|█████     | 500/1000 [1:06:40<1:06:40,  8.00s/it]")))

(defun demo-format-meter ()
  (out "  (format-meter n total elapsed &key ...) -> the line tqdm prints;~%")
  (out "  each checked against tqdm 4.70.1's format_meter on the same arguments~%")
  (loop for (label args expected) in *meters*
        for line = (apply #'w:format-meter args)
        do (out "  ~24a ~a~%" label line)
           (check line expected label)))

;;; 3. print-table -----------------------------------------------------------

(defun stack-table (box)
  (w:make-table
   :columns '("Library" ("Version" :justify :right) ("Python reference" :overflow :fold)
              ("Agree" :justify :right))
   :rows '(("cache-protocol" "0.3.0" "cachetools 8.0.5, functools.lru_cache" "52/52")
           ("markdown-protocol" "0.3.0" "CommonMark 0.31.2 spec, cmark-gfm" "675/675")
           ("tui-protocol" "0.3.0" "tqdm 4.70.1 format_meter, rich 15.0.0 Table" "406/406"))
   :box box
   :title "Parity"))

(defun rich-tables ()
  "fixtures/rich-tables.txt (gen_rich_tables.py): alist ((box . width) . lines)."
  (let ((path (asdf:system-relative-pathname "harness-demos-tui-progress"
                                             "fixtures/rich-tables.txt"))
        (result '()) (current nil))
    (with-open-file (in path :external-format :utf-8)
      (loop for line = (read-line in nil) while line
            do (if (eql 0 (search "== " line))
                   (with-input-from-string (s (subseq line 3))
                     (let ((*package* (find-package :keyword)))
                       (setf current (list (cons (read s) (read s))))
                       (push current result)))
                   (setf (cdr (last current)) (list line)))))
    (nreverse result)))

(defun trimmed (lines)
  (mapcar (lambda (l) (string-right-trim " " l)) lines))

(defun demo-table ()
  (let ((rich (rich-tables)))
    (dolist (box '(:rounded :ascii))
      (dolist (width '(80 40))
        (let ((lines (lines-of (with-output-to-string (s)
                                 (w:print-table (stack-table box) :stream s :width width))))
              (expected (rest (assoc (cons box width) rich :test #'equal))))
          (out "~%  (print-table table :width ~d)  ; :box ~s~%" width box)
          (show lines)
          (out "  rich 15.0.0, same table and width (fixtures/rich-tables.txt): ~:[DIFFERENT~;same lines~]~%"
               (equal (trimmed lines) (trimmed expected)))
          (check (trimmed lines) (trimmed expected)
                 (format nil "~s at ~d equals rich" box width))))))
  (out "~%  ~d box styles: ~(~{~a~^ ~}~)~%" (length (w:table-box-names)) (w:table-box-names))
  (check (length (w:table-box-names)) 19 "19 rich box styles"))

;;; 4. A progress-group on a headless canvas ---------------------------------

(defun demo-progress-group ()
  (multiple-value-bind (clock advance) (fake-clock)
    (let ((group (make-instance 'w:progress-group)))
      (w:progress-group-add group :total 120 :description "download" :unit "B"
                                  :unit-scale t :unit-divisor 1024 :clock clock)
      (w:progress-group-add group :total 8 :description "unpack" :clock clock)
      (w:progress-group-add group :total nil :description "index" :clock clock)
      (funcall advance 4)
      ;; What workers send with TUI-SEND; fed straight to WIDGET-UPDATE here.
      (dolist (m (list (w:make-progress-message :advance 90)
                       (w:make-progress-message :bar 1 :advance 3)
                       (w:make-progress-message :bar 2 :advance 1234)))
        (w:widget-update group m))
      (let ((canvas (tui:make-canvas 64 3)))
        (w:widget-view group canvas)
        (let ((lines (tui:canvas-lines canvas)))
          (out "  three bars on a 64x3 canvas after 4 s (worker messages: +90 to bar 0,~%")
          (out "  +3 to bar 1, +1234 to bar 2):~%")
          (show lines "  ")
          (check (length lines) 3 "one row per bar")
          (check (every (lambda (l) (<= (length l) 64)) lines) t "rows fit 64 columns"))))))

(defun demo-parity ()
  (out "  From tui-protocol's own tests (tests/widgets, fixtures from gen_parity.py,~%")
  (out "  tqdm 4.70.1 + rich 15.0.0):~%")
  (out "    format_meter 300, format_interval 14, format_sizeof 36, table layouts 56~%")
  (out "    -> 406 of 406 equal~%"))

;;; Run -----------------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '()))
    (format t "~&tui-protocol ~a (~a ~a, ~a): progress and tables without a terminal~%"
            (asdf:component-version (asdf:find-system "tui-protocol"))
            (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (section "1. do-progress on a stream that is not a TTY" (demo-plain-stream))
    (section "2. format-meter: tqdm's line" (demo-format-meter))
    (section "3. print-table at 80 and 40 columns, two box styles" (demo-table))
    (section "4. A progress-group drawn on a headless canvas" (demo-progress-group))
    (section "5. Parity (the library's own numbers)" (demo-parity))
    (banner "Summary")
    (format t "~d results checked against their expected values: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
