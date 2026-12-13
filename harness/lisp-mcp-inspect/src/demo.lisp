(in-package #:harness-demos-lisp-mcp-inspect)

;;;; lisp-mcp 0.20.0 (lisp-mcp#109): inspector handles. An image has one
;;;; inspector per connection; two MCP clients walking it at once mixed their
;;;; views. Each view now names a handle that part / back / action take.

(defvar *checks* 0)
(defvar *failures* '())

(defun out (control &rest args)
  (apply #'format t control args)
  (finish-output))

(defun check (label ok)
  (incf *checks*)
  (unless ok (push label *failures*))
  (out "  ~:[MISMATCH~;ok~]: ~a~%" ok label)
  ok)

(defun banner (title) (out "~%== ~a~%" title))

(defun first-line (text)
  (subseq text 0 (or (position #\Newline text) (length text))))

;;; The server: lisp-mcp's MAIN in a child Lisp over stdio, as an MCP client starts it

(defun server-command (root)
  "argv running lisp-mcp over stdio rooted at ROOT, with this image's ASDF setup."
  (let ((setup (merge-pathnames "lisp-mcp-child.lisp" root)))
    (with-open-file (s setup :direction :output :if-exists :supersede :external-format :utf-8)
      (with-standard-io-syntax
          (format s "(require \"asdf\")~%")
        (alexandria:when-let ((registry asdf/source-registry:*source-registry-parameter*))
          (format s "(asdf:initialize-source-registry '~S)~%" registry))
        (format s "(let ((*standard-output* *error-output*)) (asdf:load-system \"lisp-mcp\"))~%")
        (format s "(lisp-mcp:main :args (list \"--root\" ~S))~%" (uiop:native-namestring root))))
    (append (repl-protocol:current-lisp-command)
            (list "--non-interactive" "--load" (uiop:native-namestring setup)))))

(define-condition tool-error (error)
  ((tool :initarg :tool :reader tool-error-tool)
   (text :initarg :text :reader tool-error-text))
  (:report (lambda (c s) (format s "~a: ~a" (tool-error-tool c) (first-line (tool-error-text c))))))

(defun caller (client)
  "(tool &rest kvs) → the tool's text; a tool error signals TOOL-ERROR."
  (lambda (tool &rest kvs)
    (let* ((result (mcp:call-tool client tool (apply #'mcp:json-object kvs) :timeout 300))
           (text (format nil "~{~a~}" (map 'list (lambda (c) (gethash "text" c)) (gethash "content" result)))))
      (if (eq t (gethash "isError" result))
          (error 'tool-error :tool tool :text text)
          text))))

(defun handle-in (text)
  (let ((at (search "[inspector " text)))
    (and at (subseq text (+ at 11) (position #\] text :start at)))))

(defun part-index (text needle)
  (let* ((at (search needle text :test #'char-equal))
         (brace (and at (search "]{" text :start2 at))))
    (and brace (parse-integer text :start (+ brace 2) :junk-allowed t))))

;;; 1 and 2: two clients walk the inspector at once

(defun walk (call marker other rounds &key (handles t) (print nil))
  "ROUNDS of inspect → inspect-part → inspect-back on (list :MARKER (vector
:MARKER-INNER)). → how many views showed OTHER's object or not the wanted one."
  (let ((inner (format nil "~a-INNER" marker))
        (foreign 0))
    (flet ((see (step text want)
             (let ((own (and (search want text :test #'char-equal)
                             (not (search other text :test #'char-equal)))))
               (unless own (incf foreign))
               (when print
                 (out "  ~a ~12a ~a~:[   <- not its own view~;~]~%" marker step (first-line text) own)))))
      (dotimes (i rounds foreign)
        (let* ((root (funcall call "inspect" "code" (format nil "(list :~a (vector :~a))" marker inner)))
               (h (handle-in root))
               (n (part-index root inner))
               (with (if handles (list "inspector" h) '())))
          (see "inspect" root marker)
          (when n
            (see "inspect-part" (apply call "inspect-part" "index" n with) inner)
            (see "inspect-back" (apply call "inspect-back" with) "CONS")))
        (setf print nil)))))

(defun two-clients (call &key handles)
  (let* ((stream *standard-output*)
         (threads (loop for (me other) in '(("ALPHA" "BRAVO") ("BRAVO" "ALPHA"))
                        collect (let ((me me) (other other))
                                  (bt2:make-thread
                                   (lambda ()
                                     (let ((*standard-output* stream))
                                       (walk call me other 10 :handles handles :print t)))
                                   :name (format nil "client ~a" me)))))
         (counts (mapcar #'bt2:join-thread threads)))
    (out "  views not their own: ALPHA ~d, BRAVO ~d (of 30 each)~%" (first counts) (second counts))
    counts))

;;; 3: a forgotten handle

(defun part-or-inspect-again (call handle code needle)
  "inspect-part on HANDLE's view; when the handle is gone, the INSPECT-AGAIN restart opens the view anew."
  (restart-case (funcall call "inspect-part" "inspector" handle "index" 0)
    (inspect-again ()
      :report "Inspect the code again and take the part from the new handle"
      (let ((root (funcall call "inspect" "code" code)))
        (out "  inspect again: ~a~%" (first-line root))
        (funcall call "inspect-part" "inspector" (handle-in root) "index" (part-index root needle))))))

(defun run-demos ()
  (setf *checks* 0 *failures* '())
  (out "lisp-mcp ~a, repl-protocol ~a~%"
       (asdf:component-version (asdf:find-system "lisp-mcp"))
       (asdf:component-version (asdf:find-system "repl-protocol")))
  (let* ((root (uiop:ensure-directory-pathname
                (merge-pathnames (format nil "lisp-mcp-inspect-demo-~d/" (random 1000000 (make-random-state t)))
                                 (uiop:temporary-directory))))
         (client (progn (ensure-directories-exist root)
                        (mcp:mcp-connect :backend (mcp-backend-stdio:make-stdio-mcp-backend)
                                         :command (server-command root) :directory root
                                         :error-output (merge-pathnames "server-stderr.log" root)
                                         :era :legacy :name "lisp-mcp-inspect-demo")))
         (call (caller client)))
    (unwind-protect
         (progn
           (mcp:mcp-initialize client)
           (out "  ~a~%" (first-line (funcall call "repl-spawn")))
           (banner "1. Two clients, one inspector, each with its handle")
           (let ((counts (two-clients call :handles t)))
             (check "each client saw only its own views" (every #'zerop counts)))
           (banner "2. The same walk without handles (0.19 behaviour)")
           (two-clients call :handles nil)
           (out "  (any count above 0 is a view the other client moved under it)~%")
           (banner "3. A forgotten handle: tool error, restart INSPECT-AGAIN")
           (let ((view (handler-bind ((tool-error (lambda (e)
                                                    (out "  tool error: ~a~%" e)
                                                    (out "  restarts: ~{~a~^, ~}~%"
                                                         (mapcar #'restart-name (compute-restarts e)))
                                                    (invoke-restart 'inspect-again))))
                         (part-or-inspect-again call "i99999" "(list (vector :fresh))" "FRESH"))))
             (out "  then: ~a~%" (first-line view))
             (check "the new handle's part is the vector" (search "VECTOR" view :test #'char-equal)))
           (banner "4. debug-eval-in-frame on Swank: the bare value (repl-protocol#68)")
           (out "  ~a~%" (first-line (funcall call "repl-eval" "code" "(error \"stop here\")")))
           (let ((value (funcall call "debug-eval-in-frame" "frame" 0 "code" ":frame-value")))
             (out "  ~s~%" value)
             (check "=> :FRAME-VALUE, no newlines around it" (string= value (format nil "=> :FRAME-VALUE~%"))))
           (out "  ~a~%" (first-line (funcall call "debug-invoke-restart" "restart" 0))))
      (ignore-errors (funcall call "repl-disconnect"))
      (mcp-backend-stdio:close-stdio-mcp-client client :timeout 10)
      (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore)))
  (out "~%~d checks, ~d failed~{~%  ~a~}~%" *checks* (length *failures*) (reverse *failures*))
  (null *failures*))
