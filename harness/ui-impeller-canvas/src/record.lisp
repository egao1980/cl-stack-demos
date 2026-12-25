(in-package #:harness-demos-ui-impeller-canvas)

;;;; The video: every frame is a draw list drawn by the renderer into its own framebuffer,
;;;; read back and piped to ffmpeg as raw RGBA.

(defconstant +frames-per-second+ 30)

(defconstant +scale+ 2
  "Pixels a unit. The renderer draws the edges of paths, turned rects and slanted lines
without antialiasing, so the frames are drawn twice as large and ffmpeg halves them.")

(defun frame-draw-list (measurer frame)
  "The picture number FRAME; it depends on the number only."
  (multiple-value-bind (scene frame) (floor frame (* +scene-seconds+ +frames-per-second+))
    (scene-draw-list measurer scene (/ frame +frames-per-second+))))

(defun write-pixels (pixels stream)
  "Append the octets of PIXELS, a (rows columns 4) array, to STREAM, row 0 first."
  (write-sequence (make-array (array-total-size pixels) :element-type '(unsigned-byte 8)
                                                        :displaced-to pixels)
                  stream))

(defun ffmpeg-command (path)
  (list "ffmpeg" "-y" "-loglevel" "error"
        "-f" "rawvideo" "-pixel_format" "rgba"
        "-video_size" (format nil "~dx~d" (* +scale+ +width+) (* +scale+ +height+))
        "-framerate" (princ-to-string +frames-per-second+) "-i" "-"
        "-vf" (format nil "scale=~d:~d:flags=area" +width+ +height+)
        "-c:v" "libx264" "-pix_fmt" "yuv420p" "-crf" "20" "-preset" "slow"
        "-movflags" "+faststart"
        (uiop:native-namestring path)))

(defun record (&key (path (asdf:system-relative-pathname "harness-demos-ui-impeller-canvas"
                                                         "demo.mp4")))
  "Draw the video and write it to PATH with the ffmpeg on the path. Signals an error when
ffmpeg fails."
  (let* ((frames (* (scene-count) +scene-seconds+ +frames-per-second+))
         (ffmpeg (process:launch (ffmpeg-command path) :input :stream :output :inherit
                                                       :error-output :inherit
                                                       :element-type :octets)))
    (unwind-protect
         (with-session (renderer)
           (dotimes (frame frames)
             (write-pixels (backend:render-draw-list-pixels
                            renderer
                            (frame-draw-list (canvas:renderer-measurer renderer) frame)
                            +width+ +height+ :scale +scale+)
                           (process:stdin ffmpeg))))
      (close (process:stdin ffmpeg)))
    (process:wait ffmpeg)
    (unless (eql 0 (process:exit-code ffmpeg))
      (error "ffmpeg ended with ~a." (process:exit-code ffmpeg)))
    (out "~a: ~d frames of ~d by ~d, ~d a second" (file-namestring path)
         frames +width+ +height+ +frames-per-second+)
    (values)))
