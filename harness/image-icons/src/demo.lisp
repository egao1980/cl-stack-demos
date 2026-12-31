(in-package #:harness-demos-image-icons)

(defvar *failed* 0 "Checks that did not hold.")

(defun check (holds what)
  (format t "  ~:[FAILED~;ok~]  ~A~%" holds what)
  (unless holds (incf *failed*)))

(defun section (title)
  (format t "~%== ~A~%~%" title))

(defun logo (side)
  "A disc in a gradient on a transparent ground, drawn here: no outside asset."
  (let ((pixels (make-array (* side side 4) :element-type '(unsigned-byte 8) :initial-element 0))
        (centre (/ (1- side) 2)))
    (dotimes (y side)
      (dotimes (x side)
        (let ((r (/ (+ (expt (- x centre) 2) (expt (- y centre) 2)) (expt (/ side 2) 2)))
              (at (* 4 (+ x (* y side)))))
          (when (and (<= r 9/10) (not (<= 1/8 r 1/4)))
            (setf (aref pixels at) (floor (* 255 x) side)
                  (aref pixels (+ at 1)) 90
                  (aref pixels (+ at 2)) (floor (* 255 y) side)
                  (aref pixels (+ at 3)) 255)))))
    (img:make-image :width side :height side :format :rgba :pixels pixels)))

(defun output-file (name)
  (let ((path (asdf:system-relative-pathname "harness-demos-image-icons"
                                             (concatenate 'string "output/" name))))
    (ensure-directories-exist path)
    path))

(defun save (octets name)
  (with-open-file (out (output-file name) :direction :output :if-exists :supersede
                                          :element-type '(unsigned-byte 8))
    (write-sequence octets out))
  (format t "output/~A, ~:D bytes~%" name (length octets)))

(defun sides (images) (mapcar #'img:image-width images))

(defun frames (source)
  (img:image-sequence-frames (img:decode-frames source :formats '(:ico :icns))))

(defun same-pixels-p (a b)
  (and (= (length a) (length b))
       (every (lambda (x y) (equalp (img:image-pixels x) (img:image-pixels y))) a b)))

(defun ico-demo (logo)
  (section "1. app.ico from one 1024 pixel logo")
  (let* ((images (img:icon-images logo :ico))
         (octets (img:encode-image images :ico)))
    (save octets "app.ico")
    (format t "sizes ~{~D~^ ~}~%" (sides images))
    (check (same-pixels-p images (frames (output-file "app.ico"))) "read back, every pixel of every size")
    (check (equalp octets (img:encode-image (reverse images) :ico))
           "the order of the images does not change the file")))

(defun chunks (octets)
  "(type . size) of each chunk of an ICNS file."
  (flet ((be32 (at) (loop with n = 0 for k below 4
                          do (setf n (+ (* 256 n) (aref octets (+ at k))))
                          finally (return n))))
    (loop with at = 8
          while (< at (length octets))
          collect (cons (map 'string #'code-char (subseq octets at (+ at 4))) (be32 (+ at 4)))
          do (incf at (be32 (+ at 4))))))

(defun icns-demo (logo)
  (section "2. app.icns, with the 2x versions")
  (let* ((images (img:icon-images logo :icns))
         (octets (img:encode-image images :icns :retina t)))
    (save octets "app.icns")
    (format t "sizes ~{~D~^ ~}~%~%" (sides images))
    (loop for (type . size) in (chunks octets)
          for image in (frames octets)
          do (format t "  ~A  ~4D pixels  ~9:D bytes~%" type (img:image-width image) size))
    (terpri)
    (check (= 10 (length (frames octets))) "7 sizes, 3 of them stored as a 2x version too")
    (check (= 7 (length (frames (img:encode-image images :icns)))) "without :retina, one chunk a size")))

(defun reading-demo ()
  (section "3. Reading an icon file")
  (dolist (name '("app.ico" "app.icns"))
    (let* ((img:*enabled-formats* '(:ico :icns))
           (info (img:probe-image (output-file name)))
           (largest (img:decode-image (output-file name))))
      (format t "~A: ~(~A~), ~D images, the largest ~D x ~D~%" name (img:image-info-format info)
              (img:image-info-frame-count info) (img:image-info-width info) (img:image-info-height info))
      (check (= (img:image-width largest) (img:image-info-width info)) "DECODE-IMAGE gives that one")))
  (let ((refused (nth-value 1 (ignore-errors (img:decode-image (output-file "app.ico"))))))
    (format t "without :formats: ~A~%" refused)
    (check (typep refused 'img:image-unsupported-format) "both formats are off until named")))

(defun refusals-demo (logo)
  (section "4. What a file cannot hold")
  (flet ((refusal (type function)
           (let ((e (nth-value 1 (ignore-errors (funcall function)))))
             (format t "~(~A~): ~A~%" (type-of e) e)
             (check (typep e type) "signalled"))))
    (refusal 'img:image-encode-error
             (lambda () (img:encode-image (img:icon-images logo :icns :sizes '(48)) :icns)))
    (refusal 'img:image-encode-error (lambda () (img:encode-image logo :ico)))
    (refusal 'img:image-invalid-argument
             (lambda () (img:icon-images (img:resize-image logo 128 128) :ico :sizes '(256))))))

(defun restart-demo (logo)
  (section "5. An image in an encoding from before Mac OS X 10.5")
  (let* ((new (img:encode-image (img:icon-images logo :icns :sizes '(128 256)) :icns))
         (old '(105 115 51 50 0 0 0 12 0 0 0 0)) ; an is32 chunk
         (size (+ (length new) (length old)))
         (file (concatenate '(simple-array (unsigned-byte 8) (*))
                            (subseq new 0 4)
                            (loop for shift in '(24 16 8 0) collect (ldb (byte 8 shift) size))
                            old (subseq new 8))))
    (check (= 256 (img:image-width (img:decode-image file :formats '(:icns))))
           "DECODE-IMAGE reads only the largest and does not meet it")
    (let ((images (handler-bind ((img:image-unsupported-feature
                                   (lambda (e)
                                     (format t "~A~%restart: ~A~%" e (find-restart 'continue e))
                                     (continue e))))
                    (frames file))))
      (check (equal '(128 256) (sides images)) "CONTINUE leaves it out, the rest is read"))))

(defun run-demos ()
  "→ true when every check held."
  (setf *failed* 0)
  (let ((logo (logo 1024)))
    (ico-demo logo)
    (icns-demo logo)
    (reading-demo)
    (refusals-demo logo)
    (restart-demo logo))
  (format t "~%~:[~D checks FAILED~;every check held~]~%" (zerop *failed*) *failed*)
  (zerop *failed*))
