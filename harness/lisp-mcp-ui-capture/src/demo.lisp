(in-package #:harness-demos-lisp-mcp-ui-capture)

;;;; lisp-mcp 0.32.0 (lisp-mcp#151): ui-capture returns an image-protocol
;;;; capture as MCP image content, a PNG in base64 after the text line. An MCP
;;;; client over stdio captures a UI run in a spawned image, decodes the PNG and
;;;; checks its pixels. Every line printed comes from the server or from the
;;;; decoded PNG.

(defvar *checks* 0)
(defvar *failures* '())

(defun out (control &rest args)
  (apply #'format t control args)
  (finish-output))

(defun check (label ok)
  (incf *checks*)
  (unless ok
    (push label *failures*)
    (out "  CHECK FAILED: ~a~%" label))
  ok)

(defun banner (title) (out "~%== ~a ==~%" title))

(defun first-line (text)
  (subseq text 0 (or (position #\Newline text) (length text))))

;;; The server: lisp-mcp's MAIN in a child Lisp over stdio, as a client starts it.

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

(defun blocks-text (blocks)
  (format nil "~{~a~}" (loop for b in blocks when (equal "text" (gethash "type" b)) collect (gethash "text" b))))

(defun caller (client)
  "(tool &rest kvs) -> the result's content blocks, a list of JSON objects; a
tool error signals TOOL-ERROR."
  (lambda (tool &rest kvs)
    (let* ((result (mcp:call-tool client tool (apply #'mcp:json-object kvs) :timeout 300))
           (blocks (coerce (gethash "content" result) 'list)))
      (if (eq t (gethash "isError" result))
          (error 'tool-error :tool tool :text (blocks-text blocks))
          blocks))))

(defun text-of (call tool &rest kvs)
  (blocks-text (apply call tool kvs)))

(defun keys (&rest keys)
  "A key path as the tools take it: a JSON array."
  (coerce keys 'vector))

;;; The image: where it finds ui-protocol and image-backend-lisp, a camera
;;; backend and a host for headless runs.

(defun dependency-name (spec)
  (cond ((or (stringp spec) (symbolp spec)) (string-downcase spec))
        ((and (consp spec) (eq (first spec) :version)) (dependency-name (second spec)))
        ((and (consp spec) (eq (first spec) :feature)) (dependency-name (third spec)))))

(defun system-closure (names)
  "NAMES and every system they depend on, as this image's ASDF finds them."
  (let ((seen '()))
    (labels ((walk (name)
               (unless (member name seen :test #'string=)
                 (alexandria:when-let ((system (asdf:find-system name nil)))
                   (push name seen)
                   (dolist (spec (append (asdf:system-defsystem-depends-on system)
                                         (asdf:system-depends-on system)))
                     (alexandria:when-let ((dependency (dependency-name spec)))
                       (walk dependency)))))))
      (mapc #'walk names))
    (nreverse seen)))

(defparameter *width* 32)
(defparameter *height* 8)

(defun expected-pixel (x y)
  "The camera's RGBA at X, Y: red across, green down."
  (list (* 8 x) (* 32 y) 128 255))

(defparameter *image-side*
  (format nil "(progn
  (defclass cl-user::gradient-cam (stack-ui-headless:headless-backend) ()
    (:documentation \"A headless backend that can capture: a ~dx~d gradient.\"))
  (defmethod stack-ui:backend-capabilities ((b cl-user::gradient-cam))
    (list* :capture t (call-next-method)))
  (defmethod stack-ui:backend-capture ((b cl-user::gradient-cam) handle)
    (declare (ignore handle))
    (let ((pixels (make-array (* 4 ~d ~d) :element-type '(unsigned-byte 8))))
      (dotimes (y ~d)
        (dotimes (x ~d)
          (let ((i (* 4 (+ x (* y ~d)))))
            (setf (aref pixels i) (* 8 x) (aref pixels (+ i 1)) (* 32 y)
                  (aref pixels (+ i 2)) 128 (aref pixels (+ i 3)) 255))))
      (stack-image:make-image :width ~d :height ~d :format :rgba :pixels pixels)))
  (defun cl-user::host-ui (name program &rest keys)
    (let ((ready nil))
      (bt:make-thread
       (lambda ()
         (let ((run (apply (function stack-ui-headless:make-headless-ui)
                           (stack-ui-gallery:gallery-program program) :name name keys)))
           (setf ready t)
           (loop while (stack-ui:ui-run-live-p run)
                 do (sleep 0.05)
                    (stack-ui:ui-run-step run)
                    (stack-ui-headless:ui-advance run 0.05))))
       :name (concatenate (quote string) \"ui host \" name))
      (loop until ready do (sleep 0.01))
      name))
  :ready)"
          *width* *height* *width* *height* *height* *width* *width* *width* *height*)
  "Defined in the spawned image: GRADIENT-CAM, a headless backend whose capture
is an image-protocol image, and HOST-UI, which gives a headless run a thread
that steps it.")

(defun host (call name program &optional (keys ""))
  (funcall call "repl-eval" "code" (format nil "(cl-user::host-ui ~S ~S ~A)" name program keys)))

(defun start-image (call)
  (out "  ~a~%" (first-line (text-of call "repl-spawn" "name" "app")))
  (funcall call "repl-eval" "code"
           (repl-protocol:system-registry-form
            (system-closure '("ui-protocol" "ui-protocol/headless" "ui-protocol/gallery" "image-backend-lisp"))))
  (dolist (system '("ui-protocol/headless" "ui-protocol/gallery" "image-backend-lisp"))
    (funcall call "repl-load-system" "system" system))
  (funcall call "repl-eval" "code" *image-side*)
  (host call "photo" :counter ":backend (make-instance (quote cl-user::gradient-cam))")
  (host call "plain" :counter)
  (out "  ui-list~%")
  (dolist (line (uiop:split-string (string-right-trim '(#\Newline) (text-of call "ui-list"))
                                   :separator '(#\Newline)))
    (out "    ~a~%" line)))

;;; 1. The capture as an image block

(defun pixel (image x y)
  "RGBA of the decoded IMAGE at X, Y."
  (let* ((channels (ecase (stack-image:image-format image) (:rgba 4) (:rgb 3)))
         (pixels (stack-image:image-pixels image))
         (i (* channels (+ x (* y (stack-image:image-width image))))))
    (append (loop for c below channels collect (aref pixels (+ i c)))
            (when (= channels 3) (list 255)))))

(defun describe-blocks (blocks)
  (dolist (b blocks)
    (let ((type (gethash "type" b)))
      (if (equal type "text")
          (out "    text: ~a~%" (first-line (gethash "text" b)))
          (out "    ~a: mimeType ~a, data ~d base64 characters (~a...)~%" type (gethash "mimeType" b)
               (length (gethash "data" b)) (subseq (gethash "data" b) 0 (min 16 (length (gethash "data" b)))))))))

(defun demo-capture (call)
  (banner "1. ui-capture {run: photo, path: [main]}: a text line, then a PNG image block")
  (let* ((blocks (funcall call "ui-capture" "run" "photo" "path" (keys "main")))
         (image-block (find "image" blocks :key (lambda (b) (gethash "type" b)) :test #'equal)))
    (describe-blocks blocks)
    (check "two blocks, text first" (and (= 2 (length blocks)) (equal "text" (gethash "type" (first blocks)))))
    (check "the text names size and format" (search (format nil "~dx~d PNG" *width* *height*) (blocks-text blocks)))
    (check "an image/png block" (and image-block (equal "image/png" (gethash "mimeType" image-block))))
    (when image-block
      (let* ((png (stack-encoding:decode (gethash "data" image-block) :encoding :base64))
             (image (stack-image:decode-image png))
             (file (asdf:system-relative-pathname "harness-demos-lisp-mcp-ui-capture" "capture.png")))
        (out "  the client decodes the base64 (~d octets) and the PNG with image-protocol~%" (length png))
        (out "    ~dx~d ~(~a~)~%" (stack-image:image-width image) (stack-image:image-height image)
             (stack-image:image-format image))
        (check "the PNG has the capture's size"
               (and (= *width* (stack-image:image-width image)) (= *height* (stack-image:image-height image))))
        (dolist (xy (list (list 0 0) (list 31 0) (list 0 7) (list 31 7) (list 12 3)))
          (destructuring-bind (x y) xy
            (let ((got (pixel image x y)))
              (out "    pixel ~d,~d: ~{~d~^ ~}~%" x y got)
              (check (format nil "pixel ~d,~d is the gradient's" x y) (equal got (expected-pixel x y))))))
        (with-open-file (s file :direction :output :element-type '(unsigned-byte 8) :if-exists :supersede)
          (write-sequence png s))
        (out "    written to ~a~%" (file-namestring file))))))

;;; 2. A run that cannot capture: the condition and a restart

(defun capture-or-use-run (call run)
  "ui-capture on RUN's main window. When RUN's backend cannot capture, the
USE-RUN restart takes another run's name and captures that one."
  (restart-case (funcall call "ui-capture" "run" run "path" (keys "main"))
    (use-run (other)
      :report "Capture the same path in another run"
      (out "  use-run ~a~%" other)
      (capture-or-use-run call other))))

(defun demo-unsupported (call)
  (banner "2. ui-capture {run: plain}: a backend without :capture")
  (let ((blocks (handler-bind ((tool-error (lambda (e)
                                             (out "  tool error: ~a~%" (first-line (tool-error-text e)))
                                             (check "the error says unsupported"
                                                    (search "unsupported" (tool-error-text e)))
                                             (invoke-restart 'use-run "photo"))))
                  (capture-or-use-run call "plain"))))
    (describe-blocks blocks)
    (check "the restart's capture is the image block"
           (find "image" blocks :key (lambda (b) (gethash "type" b)) :test #'equal))))

;;; 3. No PNG encoder in the image

(defun demo-no-encoder (call)
  (banner "3. The image drops its image backends: no PNG encoder")
  (out "  image backends left: ~a~%"
       (first-line (text-of call "repl-eval" "code"
                            "(progn (mapc (function stack-image:unregister-image-backend) (stack-image:image-backends)) (stack-image:image-backends))")))
  (let ((blocks (funcall call "ui-capture" "run" "photo" "path" (keys "main"))))
    (describe-blocks blocks)
    (check "text only, not a tool error" (= 1 (length blocks)))
    (check "the text says there is no PNG" (search "no PNG" (blocks-text blocks)))))

(defun run-demos ()
  (setf *checks* 0 *failures* '())
  (out "lisp-mcp ~a, ui-protocol ~a, image-protocol ~a, mcp-protocol ~a~%"
       (asdf:component-version (asdf:find-system "lisp-mcp"))
       (asdf:component-version (asdf:find-system "ui-protocol"))
       (asdf:component-version (asdf:find-system "image-protocol"))
       (asdf:component-version (asdf:find-system "mcp-protocol")))
  (let* ((root (uiop:ensure-directory-pathname
                (merge-pathnames (format nil "ui-capture-demo-~d/" (random 1000000 (make-random-state t)))
                                 (uiop:temporary-directory))))
         (client (progn (ensure-directories-exist root)
                        (mcp:mcp-connect :backend (mcp-backend-stdio:make-stdio-mcp-backend)
                                         :command (server-command root) :directory root
                                         :error-output (merge-pathnames "server-stderr.log" root)
                                         :name "ui-capture-demo")))
         (call (caller client)))
    (unwind-protect
         (progn
           (mcp:mcp-initialize client)
           (start-image call)
           (demo-capture call)
           (demo-unsupported call)
           (demo-no-encoder call))
      (ignore-errors (funcall call "repl-disconnect"))
      (mcp-backend-stdio:close-stdio-mcp-client client :timeout 10)
      (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore)))
  (out "~%~d checks, ~d failed~{~%  ~a~}~%" *checks* (length *failures*) (reverse *failures*))
  (null *failures*))
