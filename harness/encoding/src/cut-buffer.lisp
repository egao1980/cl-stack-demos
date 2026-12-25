(in-package harness-demos-encoding)

(defun %decode-chunks (chunks encoding)
  "Decode CHUNKS (octet vectors read one at a time, as from a pipe) in
ENCODING. A character split across two chunks is held back with
:INCOMPLETE :DROP and joined to the next chunk. A chunk that does not
decode offers USE-VALUE: the handler passes the text to put in its place."
  (let ((carry (make-array 0 :element-type '(unsigned-byte 8)))
        (parts '()))
    (dolist (chunk chunks)
      (let ((buffer (concatenate '(vector (unsigned-byte 8)) carry chunk)))
        (restart-case
            (multiple-value-bind (text dropped)
                (stack-encoding:decode-octets buffer :encoding encoding
                                                     :incomplete :drop)
              (format t "~&  read ~{~2,'0X~^ ~} -> ~S, ~D held back~%"
                      (coerce chunk 'list) text dropped)
              (push text parts)
              (setf carry (subseq buffer (- (length buffer) dropped))))
          (use-value (text)
            :report "Put TEXT in place of the chunk."
            (push text parts)
            (setf carry (make-array 0 :element-type '(unsigned-byte 8)))))))
    (assert (zerop (length carry)))
    (apply #'concatenate 'string (nreverse parts))))

(defun %chunks (octets size)
  (loop for i from 0 below (length octets) by size
        collect (subseq octets i (min (length octets) (+ i size)))))

(defun demo-cut-buffer ()
  "Decode output that arrives in fixed-size reads cut mid-character."
  ;; A byte limit cuts UTF-8 inside a character: count the tail, keep the rest.
  (let ((log (stack-encoding:encode "build: 完了" :encoding :utf-8)))
    (let* ((cut (subseq log 0 (- (length log) 1)))
           (tail (stack-encoding:incomplete-tail-length cut :encoding :utf-8)))
      (assert (= 2 tail))
      (multiple-value-bind (text dropped)
          (stack-encoding:decode-octets cut :encoding :utf-8 :incomplete :drop)
        (assert (and (string= text "build: 完") (= dropped 2)))
        (format t "~&Cut at ~D of ~D octets: ~S, ~D octets dropped~%"
                (length cut) (length log) text dropped))))
  ;; UTF-16LE (with a surrogate pair) and Shift_JIS, read three octets at a time.
  (loop for (encoding text) in '((:utf-16le "ok 🎵 日本") (:shift_jis "ok 日本語"))
        for octets = (stack-encoding:encode text :encoding encoding)
        do (format t "~&~A, ~D octets in reads of 3:~%" encoding (length octets))
           (let ((decoded (%decode-chunks (%chunks octets 3) encoding)))
             (assert (string= decoded text))
             (format t "~&  joined: ~S~%" decoded)))
  ;; A bad octet is no cut: :DROP still signals, and the handler replaces
  ;; that chunk through the USE-VALUE restart.
  (let ((decoded
          (handler-bind ((stack-encoding:encoding-transcode-error
                           (lambda (c)
                             (format t "~&  rejected: ~A~%" c)
                             (use-value "?"))))
            (format t "~&UTF-8 with a stray #xFF:~%")
            (%decode-chunks (list #(#x6f #x6b) #(#xff #x21) #(#xe6 #x97) #(#xa5))
                            :utf-8))))
    (assert (string= decoded "ok?日"))
    (format t "~&  joined: ~S~%" decoded)))
