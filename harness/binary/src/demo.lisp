(in-package #:harness-demos-binary)

(defun hex (octets)
  (format nil "~{~2,'0X~^ ~}" (coerce octets 'list)))

(defun octets (&rest parts)
  "PARTS (octet vectors and single octets) as one octet vector."
  (apply #'concatenate '(vector (unsigned-byte 8))
         (mapcar (lambda (part) (if (integerp part) (list part) part)) parts)))

;;; ---- a track of a Standard MIDI File ----

(defun tempo-event (delta microseconds)
  "A tempo meta event: the delta time is a variable-length quantity, the tempo 24 bits."
  (octets (bin:encode-vlq delta) #(#xFF #x51 #x03) (bin:pack-integer microseconds 3)))

(defun read-tempo-events (track)
  "((delta . microseconds) ...) of TRACK, which holds tempo events alone."
  (loop with position = 0
        while (< position (length track))
        collect (multiple-value-bind (delta next) (bin:decode-vlq track :offset position)
                  (assert (equalp #(#xFF #x51 #x03) (subseq track next (+ next 3))))
                  (setf position (+ next 6))
                  (cons delta (bin:unpack-integer track 3 :offset (+ next 3))))))

(defun midi-demo ()
  (format t "~&-- tempo events of a MIDI track --~%")
  (let* ((events '((0 . 600000) (128 . 750000) (3840 . 500000)))
         (track (apply #'octets (loop for (delta . tempo) in events collect (tempo-event delta tempo)))))
    (loop for (delta . tempo) in events
          do (format t "delta ~4D -> ~5A  tempo ~D -> ~A~%"
                     delta (hex (bin:encode-vlq delta)) tempo (hex (bin:pack-integer tempo 3))))
    (format t "track: ~A~%" (hex track))
    (assert (equal events (read-tempo-events track)))
    (format t "read back: ~S~%" (read-tempo-events track))))

(defun damaged-demo ()
  (format t "~&-- damaged quantities --~%")
  (flet ((try (what &rest arguments)
           (handler-case (error "~A was read as ~A" what (apply #'bin:decode-vlq arguments))
             (bin:binary-unpack-error (e)
               (format t "~A: ~A, at ~D~%" what (bin:binary-error-message e) (bin:binary-error-offset e))))))
    (try "cut by the end of the file" #(#x00 #x81) :offset 1)
    (try "cut by the end of the chunk" #(#x00 #x81 #x00) :offset 1 :end 2)
    (try "a run of continuation bytes" (make-array 1000 :element-type '(unsigned-byte 8) :initial-element #xFF))))

;;; ---- 24-bit PCM samples, as in a WAV file ----

(defun pcm-demo ()
  (format t "~&-- 24-bit PCM samples (little endian, signed) --~%")
  (let* ((samples '(0 1 -1 8388607 -8388608))
         (data (apply #'octets (mapcar (lambda (sample) (bin:pack-integer sample 3 :endian :little :signed t))
                                       samples)))
         (back (loop for offset from 0 below (length data) by 3
                     collect (bin:unpack-integer data 3 :offset offset :endian :little :signed t))))
    (format t "~S~%-> ~A~%-> ~S~%" samples (hex data) back)
    (assert (equal samples back))
    (let ((clipped (handler-bind ((bin:binary-pack-error
                                    (lambda (e)
                                      (format t "~A: use-value 8388607~%" (bin:binary-error-message e))
                                      (use-value 8388607 e))))
                     (bin:pack-integer 9000000 3 :endian :little :signed t))))
      (format t "-> ~A~%" (hex clipped)))))

(defun run-demos ()
  (midi-demo)
  (damaged-demo)
  (pcm-demo)
  (format t "~&all checks passed~%")
  t)
