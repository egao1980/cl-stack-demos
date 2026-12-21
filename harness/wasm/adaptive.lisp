(load (merge-pathnames "adaptive-common.lisp" *load-truename*))
(in-package #:harness-demos-wasm/adaptive)

(defun application ()
  ;; A bank of byte filters and initialization routines in a single module.
  (stack-wasm:read-wat
   (with-output-to-string (s)
     (write-string "(module (memory (export \"m\") 1)" s)
     (dotimes (k 512)
       (format s "(func (export \"offset~D\") (param i32) (result i32)
                    local.get 0 i32.const ~D i32.add)" k k))
     (dotimes (k 8)
       (format s "(func (export \"filter~D\") (param i32) (result i32)
                     (local i32)
                     loop
                       local.get 1 local.get 1 i32.load8_u
                       i32.const ~D i32.add i32.store8
                       local.get 1 i32.const 1 i32.add local.set 1
                       local.get 0 i32.const 1 i32.sub local.tee 0 br_if 0
                     end local.get 1)" k (1+ k)))
     (write-string ")" s))))

(defun prepare (app phase)
  (flet ((touch (start end repetitions)
           (loop for k from start below end
                 for f = (stack-wasm:instance-export app (format nil "offset~D" k))
                 do (dotimes (j repetitions)
                      (assert (equal (list (+ k j)) (stack-wasm:invoke app f (list j))))))))
    (ecase phase
      (:control nil)
      (:scan (touch 0 512 1))
      (:capacity (touch 0 74 512))
      (:phases (touch 0 160 16) (touch 160 320 16) (touch 320 512 16)))))

(defun run-application (phase tier)
  (let* ((start (get-internal-run-time))
         (engine (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier tier))
         (app (stack-wasm:instantiate engine (application)))
         (mem (stack-wasm:instance-export app "m"))
         (input (make-array 65536 :element-type '(unsigned-byte 8)))
         (setup (cpu-ms start)))
    (dotimes (k 65536) (setf (aref input k) (mod (* 31 k) 256)))
    (flet ((run ()
             (stack-wasm:memory-write mem 0 input)
             (let ((elapsed
                     (timed
                      (lambda ()
                        (dotimes (k 8)
                          (assert (equal '(65536)
                                         (stack-wasm:invoke app (format nil "filter~D" k)
                                                            '(65536)))))))))
               (assert (loop for v across (stack-wasm:memory-read mem 0 65536)
                             for from across input always (= v (mod (+ from 36) 256))))
               elapsed)))
      (let* ((startup (timed (lambda () (prepare app phase))))
             (first (run)) (warm (loop repeat 5 collect (run))))
        (format t "~&~A / ~A setup ~,3F ms~%" phase tier setup)
        (report phase tier engine startup first warm)))))

(format t "~A ~A / wasm-backend-lisp ~A~%" (lisp-implementation-type) (lisp-implementation-version)
        (asdf:component-version (asdf:find-system "wasm-backend-lisp")))
(format t "Phase         tier            prepare      first     median plans code plan-evict code-evict bypass compiles runs iterations~%")
(dolist (phase '(:control :scan :capacity :phases))
  (dolist (tier '(:interpreter :predecoded :compiled))
    (run-application phase tier)))
