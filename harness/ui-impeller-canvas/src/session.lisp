(in-package #:harness-demos-ui-impeller-canvas)

;;; Bookkeeping ---------------------------------------------------------------

(defvar *checks* 0 "Results compared with what they should be.")
(defvar *mismatches* 0 "Results that were not what they should be.")

(defun out (control &rest arguments)
  (format t "~?~%" control arguments)
  (finish-output))

(defun banner (title)
  (out "~%== ~a ==" title))

(defun check (true label)
  "Count one self-check; print it only when it fails. Returns TRUE."
  (incf *checks*)
  (unless true
    (incf *mismatches*)
    (out "  MISMATCH: ~a" label))
  true)

(defun stop-on-mismatch ()
  (unless (zerop *mismatches*)
    (error "~d of ~d checks failed." *mismatches* *checks*)))

;;; A hidden window, its OpenGL ES context, an Impeller context, a renderer ---

(defun resolve (name)
  "The address of the GL function NAME, for the current context."
  (sdl:sdl-gl-get-proc-address name))

(defun sdl-check (value function)
  "VALUE, unless it is SDL's false or NULL: then an error with SDL's message."
  (if (or (null value) (and (cffi:pointerp value) (cffi:null-pointer-p value)))
      (error "~a: ~a" function (sdl:sdl-get-error))
      value))

(defun call-with-gl-window (function)
  "Call FUNCTION while the OpenGL ES 3.0 context of a hidden SDL window is current.
The context goes first, then the window, then SDL, whatever way FUNCTION ends."
  (sdl3:with-sdl3-float-traps
    (sdl3:open-sdl3 :subsystems '(:video :events))
    (unwind-protect
         (progn
           (sdl:sdl-gl-reset-attributes)
           (loop for (attribute value)
                   in `((,sdl:+sdl-gl-context-profile-mask+ ,sdl:+sdl-gl-context-profile-es+)
                        (,sdl:+sdl-gl-context-major-version+ 3)
                        (,sdl:+sdl-gl-context-minor-version+ 0)
                        (,sdl:+sdl-gl-stencil-size+ 8))
                 do (sdl-check (sdl:sdl-gl-set-attribute attribute value) "SDL_GL_SetAttribute"))
           (let ((window (sdl-check (sdl:sdl-create-window
                                     "ui-impeller-canvas" 64 64
                                     (logior sdl:+sdl-window-hidden+ sdl:+sdl-window-opengl+))
                                    "SDL_CreateWindow")))
             (unwind-protect
                  (let ((gl (sdl-check (sdl:sdl-gl-create-context window) "SDL_GL_CreateContext")))
                    (unwind-protect
                         (progn
                           (sdl-check (sdl:sdl-gl-make-current window gl) "SDL_GL_MakeCurrent")
                           (funcall function))
                      (sdl:sdl-gl-destroy-context gl)))
               (sdl:sdl-destroy-window window))))
      (sdl3:close-sdl3))))

(defconstant +plain-frames+ 8
  "Pictures without a layer that end every session.")

(defun draw-plain-frames (renderer)
  "End a session safely. Known defect, https://github.com/egao1980/cl-stack-impeller/issues/4:
the process can die when the GL context is destroyed within five frames of a translucent
layer over overlapping shapes. No library hides that yet, so a program has to draw some
pictures without a layer last."
  (loop repeat +plain-frames+
        do (backend:render-draw-list-pixels
            renderer
            (canvas:make-draw-list (canvas:draw-rect 0 0 8 8 (canvas:make-draw-color 0 0 0)))
            8 8)))

(defun call-with-session (function)
  "Call FUNCTION with an impeller-renderer. Everything happens on the calling thread, and is
released in the order that matters: the renderer, the Impeller context, the GL context."
  (call-with-gl-window
   (lambda ()
     (impeller:with-impeller-float-traps
       (impeller:with-impeller-handles
           ((context :context (impeller:make-opengl-es-context #'resolve)))
         (backend:with-impeller-renderer (renderer context #'resolve)
           (unwind-protect (funcall function renderer)
             (draw-plain-frames renderer))))))))

(defmacro with-session ((renderer) &body body)
  `(call-with-session (lambda (,renderer) ,@body)))
