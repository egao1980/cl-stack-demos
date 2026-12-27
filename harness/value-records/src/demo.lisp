;;;; A tour of value-protocol 0.3.1: immutable value records with structural
;;;; equality and flat vector storage (egao1980/cl-stack#732), and constructors
;;;; that refuse wrong values. The model is a score of spelled notes, shaped
;;;; like music-theory's SPELLED-PITCH with a bounded octave. Every result with
;;;; a known answer is checked: RUN-DEMOS returns NIL when one differs or a
;;;; section stops on an error. Timings and byte counts are printed and not
;;;; checked, except "allocates nothing".

(in-package #:harness-demos-value-records)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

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
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun ms (function)
  (let ((start (get-internal-real-time)))
    (funcall function)
    (round (* 1000 (- (get-internal-real-time) start)) internal-time-units-per-second)))

(defun bytes-consed ()
  #+sbcl (sb-ext:get-bytes-consed)
  #-sbcl 0)

(defmacro consing (&body body)
  "Bytes allocated by BODY (0 where the implementation cannot say)."
  `(let ((before (bytes-consed)))
     ,@body
     (- (bytes-consed) before)))

(defun full-gc () (trivial-garbage:gc :full t))

;;; The model -----------------------------------------------------------------

(define-value-record pitch
  "A spelled pitch: letter C..B as 0..6, alter in flats and sharps, octave."
  (letter 0 :type (integer 0 6))
  (alter 0 :type (integer -2 2))
  (octave 4 :type (signed-byte 8)))

(define-value-record note
  (pitch (pitch 0 0 4) :type pitch)
  (onset 0d0 :type double-float)
  (duration 1f0 :type single-float))

(define-value-record (interned-pitch :intern t)
  (letter 0 :type (integer 0 6))
  (alter 0 :type (integer -2 2))
  (octave 4 :type (signed-byte 8)))

(define-value-record lyric
  (text "" :type string)
  (at 0d0 :type double-float))

(defparameter +letter-semitones+ #(0 2 4 5 7 9 11))

(declaim (inline midi))
(defun midi (letter alter octave)
  (+ (* 12 (+ octave 1)) (aref +letter-semitones+ letter) alter))

;;; 1. Records are values -----------------------------------------------------

(defun demo-values ()
  (let ((a (pitch 3 1 4))               ; F#4
        (b (make-pitch :letter 3 :alter 1)))
    (out "(pitch 3 1 4)               → ~s~%" a)
    (out "(make-pitch :letter 3 :alter 1) → ~s~%" b)
    (check (value= a b) t "value= of equal pitches")
    (check (pitch= a b) t "pitch=")
    (check (value= a (pitch 3 1 5)) nil "value= of different pitches")
    (check (= (value-hash a) (value-hash b)) t "equal hashes")
    (out "value= ~s, same hash ~s, value-hash ~d~%"
         (value= a b) (= (value-hash a) (value-hash b)) (value-hash a))
    (check (fboundp '(setf pitch-octave)) nil "no writer function")
    (out "writer function for a field: ~s~%" (fboundp '(setf pitch-octave)))
    (let ((up (with a :octave 5)))
      (out "(with a :octave 5)          → ~s, a is still ~s~%" up a)
      (check (value= up (pitch 3 1 5)) t "with")
      (check (value= a (pitch 3 1 4)) t "with leaves the original"))
    (let* ((n (note a 0d0 1f0))
           (kept n))
      (setf (pitch-octave (note-pitch n)) 2)
      (out "(setf (pitch-octave (note-pitch n)) 2) → ~s~%" n)
      (out "another holder of the old note       → ~s~%" kept)
      (check (value= n (note (pitch 3 1 2) 0d0 1f0)) t "setf on a nested field")
      (check (value= kept (note (pitch 3 1 4) 0d0 1f0)) t "the old value is untouched"))
    (let ((read-back (read-from-string (prin1-to-string a))))
      (check (value= read-back a) t "print and read back")
      (out "printed and read back: ~s~%" (value= read-back a)))
    (let ((table (make-value-table)))
      (dolist (p (list a b (pitch 0 0 4) (pitch 3 1 4) (pitch 0 0 4)))
        (incf (value-table-get p table 0)))
      (out "value table over five pitches: ~d keys, F#4 seen ~d times~%"
           (value-table-count table) (value-table-get a table))
      (check (value-table-count table) 2 "distinct keys")
      (check (value-table-get a table) 3 "count of F#4"))))

;;; 2. Interning --------------------------------------------------------------

(defun demo-interning ()
  (let ((a (interned-pitch 3 1 4))
        (b (interned-pitch 3 1 4)))
    (out "(eq (interned-pitch 3 1 4) (interned-pitch 3 1 4)) → ~s~%" (eq a b))
    (check (eq a b) t "interned records are eq")
    (check (eq a (with (interned-pitch 3 1 5) :octave 4)) t "an updated copy is interned too")
    (let ((table (make-hash-table :test 'eql)))
      (setf (gethash a table) :f-sharp)
      (out "as an EQL hash table key: ~s~%" (gethash (interned-pitch 3 1 4) table))
      (check (gethash (interned-pitch 3 1 4) table) :f-sharp "eql table key"))
    (out "printed: ~a~%" a)))

;;; 3. Flat storage -----------------------------------------------------------

(defun demo-layout ()
  (out "~12a ~8a ~a~%" "record" "flat" "fields")
  (dolist (name '(pitch note lyric))
    (out "~12a ~8a ~a~%" (string-downcase name) (flat-p name)
         (string-downcase (format nil "~a" (record-fields name)))))
  (let ((float-arrays (not (eq t (upgraded-array-element-type 'double-float)))))
    (check (flat-p 'pitch) t "pitch is flat")
    (check (flat-p 'note) float-arrays "note is flat where floats have arrays")
    (check (flat-p 'lyric) nil "a string field is not flat"))
  (let ((v (make-note-vector 4)))
    (out "~s~%" v)
    (note-vset v 1 (pitch 4 0 3) 1.5d0 0.5f0)
    (setf (pitch-alter (note-pitch (note-vref v 1))) -1)
    (incf (note-onset (note-vref v 1)) 0.25d0)
    (out "element 1 after a store by fields and two field writes: ~s~%" (note-vref v 1))
    (check (value= (note-vref v 1) (note (pitch 4 -1 3) 1.75d0 0.5f0)) t "field writes")
    (check (value= (note-vref v 0) (make-note)) t "neighbours untouched")
    (check (value= (note-vref v 2) (make-note)) t "neighbours untouched"))
  (let ((v (make-lyric-vector 2)))
    (out "~s~%" v)
    (setf (lyric-text (lyric-vref v 1)) "la")
    (check (lyric-text (lyric-vref v 1)) "la" "the boxed fallback has the same API")))

;;; 4. A score of a million notes ---------------------------------------------

(defparameter *notes* 1000000)

(defun fill-records (v)
  (declare (type simple-vector v) (optimize speed))
  (dotimes (i (length v) v)
    (setf (svref v i)
          (note (pitch (mod i 7) (- (mod i 3) 1) (+ 2 (mod i 5))) (float i 1d0) 1f0))))

(defun fill-flat (v)
  (declare (type note-vector v) (optimize speed))
  (dotimes (i (value-vector-length v) v)
    (note-vset v i (pitch (mod i 7) (- (mod i 3) 1) (+ 2 (mod i 5))) (float i 1d0) 1f0)))

(defun octave-up-records (v)
  "Every note an octave higher and half a beat later."
  (declare (type simple-vector v) (optimize speed))
  (dotimes (i (length v))
    (let ((n (svref v i)))
      (declare (type note n))
      (setf (svref v i)
            (note (pitch-with (note-pitch n) :octave (1+ (pitch-octave (note-pitch n))))
                  (+ 0.5d0 (note-onset n))
                  (note-duration n))))))

(defun octave-up-flat (v)
  (declare (type note-vector v) (optimize speed))
  (do-value-vector ((note pitch onset) v)
    (incf (pitch-octave pitch))
    (incf onset 0.5d0)))

(defun midi-sum-records (v)
  (declare (type simple-vector v) (optimize speed))
  (let ((sum 0))
    (declare (type fixnum sum))
    (dotimes (i (length v) sum)
      (let ((p (note-pitch (the note (svref v i)))))
        (incf sum (the fixnum (midi (pitch-letter p) (pitch-alter p) (pitch-octave p))))))))

(defun midi-sum-flat (v)
  (declare (type note-vector v) (optimize speed))
  (let ((sum 0))
    (declare (type fixnum sum))
    (do-value-vector ((note pitch) v :result sum)
      (incf sum (the fixnum (midi (pitch-letter pitch) (pitch-alter pitch) (pitch-octave pitch)))))))

(defun demo-score ()
  (let* ((n *notes*)
         (records (make-array n :initial-element (make-note)))
         (flat (make-note-vector n))
         (rows '()))
    (flet ((row (name records-ms records-bytes flat-ms flat-bytes)
             (push (list name records-ms records-bytes flat-ms flat-bytes) rows)))
      (let* (rb fb
             (rt (ms (lambda () (setf rb (consing (fill-records records))))))
             (ft (ms (lambda () (setf fb (consing (fill-flat flat)))))))
        (row "fill" rt rb ft fb)
        ;; 0.2.1 built each nested pitch first: 46 MB (value-protocol#8)
        #+sbcl (check (< fb 4096) t "the flat fill allocates nothing"))
      (check (loop for i in '(0 1 499999 999999)
                   always (value= (svref records i) (note-vref flat i)))
             t "both hold the same notes after the fill")
      (full-gc)
      (let* (rb fb
             (rt (ms (lambda () (setf rb (consing (octave-up-records records))))))
             (ft (ms (lambda () (setf fb (consing (octave-up-flat flat)))))))
        (row "octave up, half a beat later" rt rb ft fb)
        #+sbcl (check (< fb 4096) t "the flat update allocates nothing"))
      (check (loop for i in '(0 1 499999 999999)
                   always (value= (svref records i) (note-vref flat i)))
             t "both hold the same notes after the update")
      (check (value= (note-vref flat 10) (note (pitch 3 0 3) 10.5d0 1f0)) t "note 10")
      (let* (rs fs rb fb
             (rt (ms (lambda () (setf rb (consing (dotimes (k 10) (setf rs (midi-sum-records records))))))))
             (ft (ms (lambda () (setf fb (consing (dotimes (k 10) (setf fs (midi-sum-flat flat)))))))))
        (row "sum of MIDI numbers, 10 passes" rt rb ft fb)
        (check rs fs "the same MIDI sum" :test #'=)
        (out "sum of MIDI numbers over ~:d notes: ~:d~%" n fs))
      ;; GC cost with each representation live on its own
      (setf flat nil)
      (full-gc)
      (let ((records-gc (ms #'full-gc)))
        (setf flat (make-note-vector n) records nil)
        (fill-flat flat)
        (full-gc)
        (row "full GC with the data live" records-gc nil (ms #'full-gc) nil)))
    (out "~%~:d notes, flat: ~a~%" n (flat-p 'note))
    (out "~32a ~22@a ~22@a~%" "" "vector of records" "note-vector")
    (dolist (r (reverse rows))
      (destructuring-bind (name rt rb ft fb) r
        (flet ((megabytes (bytes)
                 (if bytes (format nil "~,1f MB" (/ bytes 1048576d0)) "")))
          (out "~32a ~6d ms ~12@a ~6d ms ~12@a~%"
               name rt (megabytes rb) ft (megabytes fb)))))
    #-sbcl (out "(allocation is only measured on SBCL)~%")))

;;; 5. What still builds a record ----------------------------------------------

(declaim (notinline octave-of onset-direct onset-through-function))
(defun octave-of (n)
  (pitch-octave (note-pitch n)))

(defun onset-direct (v)
  (declare (type note-vector v))
  (let ((sum 0d0))
    (declare (type double-float sum))
    (dotimes (i (value-vector-length v) (> sum -1d0))
      (incf sum (note-onset (note-vref v i))))))

(defun onset-through-function (v)
  (declare (type note-vector v))
  (let ((sum 0))
    (declare (type fixnum sum))
    (dotimes (i (value-vector-length v) (> sum -1))
      (incf sum (the fixnum (octave-of (note-vref v i)))))))

(defun demo-limits ()
  (let ((v (make-note-vector 100000)))
    (onset-direct v) (onset-through-function v)
    (let ((direct (consing (onset-direct v)))
          (through (consing (onset-through-function v))))
      (out "100,000 reads written as (note-onset (note-vref v i)):   ~:d bytes~%" direct)
      (out "100,000 elements passed to a function that reads a field: ~:d bytes~%" through)
      #+sbcl (check (< direct 4096) t "the direct read allocates nothing")
      #+sbcl (check (> through 1000000) t "passing the element builds it")
      (out "A record that is passed on is built first. Fused access needs the read~%~
            written at the vector access, or DO-VALUE-VECTOR.~%"))))

;;; Entry point ----------------------------------------------------------------

(define-checked-struct (tempo (:constructor make-tempo))
    "A structure with identity, so no value record."
  (bpm 120 :type (real (0)) :read-only t)
  (beat-unit 1/4 :type rational :read-only t))

(defun refused (constructor &rest arguments)
  "The value and type in the TYPE-ERROR of this call, or :ACCEPTED."
  (handler-case (progn (apply constructor arguments) :accepted)
    (type-error (c) (list (type-error-datum c) (type-error-expected-type c)))))

(defun demo-checks ()
  (out "a plain call: ~s~%" (make-tempo :bpm 90))
  (loop for (label constructor . arguments)
          in (list (list "(pitch 7 0 4)" #'pitch 7 0 4)
                   (list "(make-pitch :octave 128)" #'make-pitch :octave 128)
                   (list "(interned-pitch 0 3 4)" #'interned-pitch 0 3 4)
                   (list "(make-tempo :bpm 0)" #'make-tempo :bpm 0)
                   (list "(make-tempo :beat-unit \"1/4\")" #'make-tempo :beat-unit "1/4"))
        for result = (apply #'refused constructor arguments)
        do (out "~30a type-error: ~s~%" label (if (consp result) (first result) result))
           (check (consp result) t label))
  (check (tempo-bpm (make-tempo)) 120 "default"))

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '())
        (*print-right-margin* 110))
    (format t "~&value-protocol ~a (~a ~a, ~a): value records and flat vectors~%"
            (asdf:component-version (asdf:find-system "value-protocol"))
            (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (section "1. Records are values" (demo-values))
    (section "2. Interning: equal records are EQ" (demo-interning))
    (section "3. Flat storage and the boxed fallback" (demo-layout))
    (section "4. A score of a million notes" (demo-score))
    (section "5. What still builds a record" (demo-limits))
    (section "6. Constructors refuse wrong values, on every Lisp" (demo-checks))
    (banner "Summary")
    (format t "~d results checked against their expected values: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
