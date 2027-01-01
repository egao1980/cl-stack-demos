;;;; octets.lisp -- octets that a host function reads and writes in the memory of the VM
;;;; (miser.HEAPU8), called from four threads that collect all the while.

(defpackage #:octets
  (:use #:cl)
  (:export #:run))

(in-package #:octets)

(defun check (seed)
  "Have JavaScript add one to each octet of a vector in place, and look at them."
  (let ((octets (make-array (+ 100 (* 997 (mod seed 50)))
                            :element-type '(unsigned-byte 8) :initial-element (mod seed 255))))
    (miser-ffi:with-vector-data-pointer (pointer octets)
      (miser-sys:host-call "add-one" (format nil "~D ~D" (miser-ffi:foreign-pointer-address pointer)
                                             (length octets))))
    (assert (every (lambda (octet) (= octet (1+ (mod seed 255)))) octets))))

(defun run (text)
  "TEXT is how many vectors each of the four threads passes."
  (let ((threads (loop for i below 4
                       collect (miser-thread:make-thread
                                (lambda (i)
                                  (dotimes (n (parse-integer text) n)
                                    (make-list 5000)
                                    (when (zerop (mod n 25)) (miser-ext:gc :full t))
                                    (check (+ i (* 4 n)))))
                                :arguments (list i)))))
    (princ-to-string (reduce #'+ threads :key #'miser-thread:join-thread))))
