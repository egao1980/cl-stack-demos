;;;; Section 11: cl-stack-executors/promises on a real libuv loop.
;;;; Pool workers finish the futures; the bridge hops back with WAKE-CALL, so
;;;; the Blackbird promises settle on the loop thread; EVENT-PROTOCOL/PROMISES
;;;; :AWAIT drives the loop from here.

(in-package #:harness-demos-executors)

(defun demo-promises ()
  (section "11. cl-stack-executors/promises: futures awaited on a libuv loop"
    (let* ((backend (uv:make-libuv-backend))
           (loop (ev:make-event-loop backend))
           (main (thread-name)))
      (out "backend ~s, loop ~s~%~%" (type-of backend) (type-of loop))
      (unwind-protect
           (ev:with-event-backend (backend)
             (ev:with-event-loop-var (loop)
               (with-pool (pool :workers 4 :name "pool")
                 ;; a: resolve, and where things run
                 (let* ((where (make-recorder))
                        (f (ex:executor-submit pool (lambda ()
                                                      (record where (list :task (thread-name)))
                                                      (sleep 0.1)
                                                      42)))
                        (p (bb:attach (exp:future-promise f loop)
                                      (lambda (v)
                                        (record where (list :then (thread-name)))
                                        v)))
                        (v (evp:await p :timeout 5)))
                   (out "a. FUTURE-PROMISE + AWAIT => ~s~%   ~s~%" v (recorded where))
                   (check v 42 "resolve")
                   (check (second (second (recorded where))) main "settled on the loop thread"))
                 ;; b: multiple values
                 (out "b. multiple values: ~s~%"
                      (multiple-value-list
                       (evp:await (exp:submit-promise pool loop (lambda () (values 1 2 3)))
                                  :timeout 5)))
                 ;; c: rejection with the same object
                 (let* ((err (make-condition 'boom :tag "on the pool"))
                        (got (handler-case
                                 (evp:await (exp:submit-promise pool loop (lambda () (error err)))
                                            :timeout 5)
                               (boom (c) c))))
                   (out "c. a failing task: AWAIT signalled ~a, (EQ original) ~s~%" got (eq got err))
                   (check (eq got err) t "rejected with the same object"))
                 ;; d: cancelled future
                 (let ((gate (make-gate)))
                   (with-pool (solo :workers 1 :name "solo")
                     (ex:executor-submit solo (lambda () (gate-wait gate)))
                     (gate-await-arrivals gate 1)
                     (let ((q (ex:executor-submit solo (lambda () :never))))
                       (ex:future-cancel q)
                       (out "d. a cancelled future: AWAIT signalled ~s~%"
                            (handler-case (evp:await (exp:future-promise q loop) :timeout 5)
                              (ex:future-cancelled (c) (type-of c))))
                       (gate-open! gate))))
                 ;; e: gather four submits: one wave on four workers
                 (let* ((t0 (clock))
                        (ps (loop for i from 1 to 4
                                  collect (let ((i i))
                                            (exp:submit-promise pool loop
                                                                (lambda () (sleep 0.2) (* i 10))))))
                        (v (evp:await (apply #'evp:gather ps) :timeout 5)))
                   (out "e. GATHER of 4 SUBMIT-PROMISEs (0.2 s each): ~s after ~,2f s~%" v (elapsed t0))
                   (check v '(10 20 30 40) "gather")
                   (check (< (elapsed t0) 0.35) t "gather in parallel"))
                 ;; f: Blackbird chaining
                 (out "f. BB:CHAIN :THEN on a pool result: ~s~%"
                      (evp:await (bb:chain (exp:submit-promise pool loop (lambda () 6))
                                   (:then (x) (* x 7)))
                                 :timeout 5))
                 ;; g: await timeout
                 (out "g. AWAIT :TIMEOUT 0.1 on a 0.5 s task: ~s~%"
                      (handler-case (evp:await (exp:submit-promise pool loop (sleeper 0.5 :slow))
                                               :timeout 0.1)
                        (error (c) (type-of c))))
                 ;; h: event-protocol's own submit-promise with this pool as :executor
                 (out "h. EVENT-PROTOCOL/PROMISES:SUBMIT-PROMISE :EXECUTOR (EXECUTOR-RUNNER pool): ~s~%"
                      (evp:await (evp:submit-promise loop (lambda () (thread-name))
                                                     :executor (ex:executor-runner pool))
                                 :timeout 5))
                 ;; i: libuv's default hop-off pool (cl-stack-executors inside the backend)
                 (out "i. EVENT-PROTOCOL/PROMISES:SUBMIT-PROMISE on libuv's own pool: ~s~%"
                      (evp:await (evp:submit-promise loop (lambda () (thread-name))) :timeout 5))
                 (let* ((err (make-condition 'boom :tag "libuv pool"))
                        (got (handler-case
                                 (evp:await (evp:submit-promise loop (lambda () (error err)))
                                            :timeout 5)
                               (boom (c) c))))
                   (out "   and a failing thunk there: ~a, (EQ original) ~s~%" got (eq got err))
                   (check (eq got err) t "libuv submit rejects with the same object")))))
        (ev:close-event-loop backend loop)))))
