(in-package #:harness-demos-ui-impeller-widgets)

;;; The video: the pointer scenes and the agent's, each frame read back from the window ----

(defconstant +film-width+ 1200)
(defconstant +film-height+ 800)

(defun ffmpeg-command (path width height)
  "Raw pictures of WIDTH by HEIGHT on its input, the film at PATH."
  (list "ffmpeg" "-y" "-loglevel" "error"
        "-f" "rawvideo" "-pixel_format" "rgba"
        "-video_size" (format nil "~dx~d" width height)
        "-framerate" (princ-to-string +frames-per-second+) "-i" "-"
        "-vf" (format nil "scale=~d:~d:flags=area" +film-width+ +film-height+)
        "-c:v" "libx264" "-pix_fmt" "yuv420p" "-crf" "21" "-preset" "slow"
        "-movflags" "+faststart"
        (uiop:native-namestring path)))

(defun picture-size ()
  "(WIDTH HEIGHT) in pixels of what a stage shows: it depends on the display's scale."
  (with-stage (stage (gallery:gallery-program :counter))
    (let ((picture (ui:ui-capture (core:rendered-window (stage-run stage))
                                  :run (stage-run stage))))
      (list (image:image-width picture) (image:image-height picture)))))

(defun call-with-film (path function)
  "Call FUNCTION while what the stages shoot goes to the film at PATH. -> the frames."
  (destructuring-bind (width height) (picture-size)
    (let ((ffmpeg (process:launch (ffmpeg-command path width height)
                                  :input :stream :output :inherit :error-output :inherit
                                  :element-type :octets)))
      (setf *film* (make-instance 'film :stream (process:stdin ffmpeg)))
      (unwind-protect
           (progn (funcall function) (film-frames *film*))
        (setf *film* nil)
        (close (process:stdin ffmpeg))
        (process:wait ffmpeg)
        (unless (eql 0 (process:exit-code ffmpeg))
          (error "ffmpeg ended with ~a." (process:exit-code ffmpeg)))))))

(defun record (&key (path (asdf:system-relative-pathname "harness-demos-ui-impeller-widgets"
                                                         "demo.mp4")))
  "Make the video at PATH with the ffmpeg on the path: the same scenes as MAIN's, with the same
checks. Signals an error when a check or ffmpeg fails."
  (setf *checks* 0 *mismatches* 0)
  (quiet-log)
  (let ((frames (call-with-film path (lambda ()
                                       (vocabulary-scene)
                                       (selection-scene)
                                       (dialog-scene :dark)
                                       (person-scene)
                                       (agent-scene)))))
    (stop-on-mismatch)
    (out "~a: ~d frames of ~d by ~d, ~d a second; ~d checks" (file-namestring path) frames
         +film-width+ +film-height+ +frames-per-second+ *checks*)
    (values)))
