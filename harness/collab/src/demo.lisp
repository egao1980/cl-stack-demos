;;;; A tour of collab-protocol 0.1.0 (egao1980/collab-protocol#1): records for
;;;; agents that share machines and repositories. Hosts and lanes, version
;;;; reservations, a message board and a work queue on the in-memory store,
;;;; with the conditions and restarts of the failure paths. The store clock is
;;;; driven by hand, so the output is the same on every run. RUN-DEMOS returns
;;;; NIL when a check fails or a section stops on an error.

(in-package #:harness-demos-collab)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defvar *now* 1000 "The demo clock, in seconds.")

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

(defun condition-text (c)
  (format nil "~(~a~): ~a" (type-of c) c))

(defun fresh-store ()
  "A memory store on the hand-driven clock, lease 300 s."
  (setf *now* 1000)
  (c:make-memory-store :clock (lambda () *now*) :lease 300))

(defun lanes (records)
  (mapcar #'c:announcement-lane records))

;;; 1. Hosts and presence -----------------------------------------------------

(defun demo-presence ()
  (section "1. Hosts and lanes: who works where"
    (let ((store (fresh-store)))
      (c:register-host store "mac" :os "darwin" :arch "arm64"
                                    :offers '(:os "darwin" :lisp "sbcl"))
      (c:register-host store "linux" :os "linux" :arch "x86-64"
                                      :offers '(:os "linux" :lisp "sbcl"))
      (out "  hosts: ~{~a~^, ~}~%" (mapcar #'c:host-id (c:list-hosts store)))
      (c:announce store "lane-a" "mac" :repo "json-protocol" :path "/w/lane-json"
                                       :item "json-protocol#12" :pids '(4101))
      (c:announce store "lane-b" "mac" :repo "http-protocol" :path "/w/lane-http"
                                       :pids '(4202 4203))
      (c:announce store "lane-c" "linux" :repo "json-protocol" :path "/w/lane-json")
      (out "  live lanes: ~{~a~^, ~}~%" (lanes (c:list-announcements store)))
      (out "  who has pid 4203 on mac? ~{~a~}~%"
           (check (lanes (c:who store :host "mac" :pid 4203)) '("lane-b") "who pid"))
      (out "  who is in /w/lane-json/src on mac? ~{~a~}~%"
           (check (lanes (c:who store :host "mac" :path "/w/lane-json/src"))
                  '("lane-a") "who path"))
      (out "  who works on json-protocol, any host? ~{~a~^, ~}~%"
           (check (lanes (c:who store :repo "json-protocol")) '("lane-a" "lane-c")
                  "who repo"))
      ;; Failure path 1: a second lane in the same checkout. Presence is
      ;; advisory: the record is stored, CHECKOUT-SHARED is a warning.
      (let ((warned nil))
        (handler-bind ((c:checkout-shared
                         (lambda (w)
                           (setf warned (c:checkout-shared-holders w))
                           (out "  warning ~a~%" (condition-text w))
                           (muffle-warning w))))
          (c:announce store "lane-d" "mac" :repo "json-protocol" :path "/w/lane-json/"))
        (check warned '("lane-a") "checkout-shared holders")
        (out "  lane-d is stored anyway: ~a~%"
             (check (not (null (c:find-announcement store "lane-d"))) t "lane-d stored")))
      ;; Expiry by the store clock; a heartbeat cannot bring a lane back.
      (setf *now* 1200)
      (c:heartbeat store "lane-a" :state :idle)
      (setf *now* 1400)
      (out "  t=1400, after a 300 s lease: live lanes ~{~a~^, ~} (lane-a beat at 1200)~%"
           (check (lanes (c:list-announcements store)) '("lane-a") "expiry"))
      (handler-case (c:heartbeat store "lane-b")
        (c:lane-not-found (e)
          (check (c:lane-not-found-lane e) "lane-b" "lane-not-found")
          (out "  heartbeat lane-b: ~a~%" (condition-text e))))
      (out "  release-lane lane-a => ~a~%" (check (c:release-lane store "lane-a") t "release")))))

;;; 2. Version reservations ---------------------------------------------------

(defun demo-reservations ()
  (section "2. Version reservations: the one place the protocol refuses"
    (let ((store (fresh-store)))
      (out "  next-version: 0.4.0 -> ~a, 0.3.1 -> ~a, 1.0.0 -> ~a~%"
           (check (c:next-version "0.4.0") "0.5.0" "next 0.4.0")
           (check (c:next-version "0.3.1") "0.3.2" "next 0.3.1")
           (check (c:next-version "1.0.0") "2.0.0" "next 1.0.0"))
      (c:reserve-version store "json-protocol" "0.5.0" "lane-a")
      (out "  lane-a reserves json-protocol 0.5.0~%")
      ;; Failure path 2: lane-b asks for the same version.
      (handler-case (c:reserve-version store "json-protocol" "0.5.0" "lane-b")
        (c:version-held (e)
          (check (c:version-held-holder e) "lane-a" "holder")
          (out "  lane-b, no handler: ~a~%" (condition-text e))))
      ;; The same refusal with the TAKE-NEXT-VERSION restart.
      (let ((r (handler-bind ((c:version-held #'c:take-next-version))
                 (c:reserve-version store "json-protocol" "0.5.0" "lane-b"))))
        (out "  lane-b with take-next-version => ~a ~a~%"
             (c:reservation-repo r)
             (check (c:reservation-version r) "0.6.0" "take-next-version")))
      ;; Publishing records the version and posts a board notice.
      (let ((m (c:mark-published store "json-protocol" "0.5.0" :lane "lane-a" :host "mac")))
        (out "  mark-published 0.5.0 posts to ~s: ~s~%" (c:message-topic m) (c:message-data m)))
      (handler-bind ((c:version-published
                       (lambda (e)
                         (out "  lane-c asks for 0.5.0: ~a~%" (condition-text e))
                         (out "  ... handler picks 0.5.1 with use-value~%")
                         (use-value "0.5.1" e))))
        (c:reserve-version store "json-protocol" "0.5.0" "lane-c"))
      (out "  live reservations: ~{~a~^, ~}~%"
           (check (mapcar (lambda (r)
                            (format nil "~a@~a" (c:reservation-version r)
                                    (c:reservation-lane r)))
                          (c:list-reservations store))
                  '("0.5.1@lane-c" "0.6.0@lane-b") "reservations"))
      (handler-case (c:reserve-version store "json-protocol" "v1" "lane-c")
        (type-error (e)
          (check t t "bad version")
          (out "  version \"v1\": type-error (~s is not a version string)~%"
               (type-error-datum e)))))))

;;; 3. Board ------------------------------------------------------------------

(defun demo-board ()
  (section "3. Message board: topics, cursors and a long-poll wait"
    (let ((store (fresh-store)))
      (c:post-message store :everyone :notice "main of cl-stack moved" :author "lane-a")
      (c:post-message store '(:repo "json-protocol") :question "who owns #12?" :author "lane-b")
      (c:post-message store '(:lane "lane-a") :notice "your lane is idle" :author "lane-c")
      (multiple-value-bind (msgs cursor)
          (c:read-messages store :topics '((:repo "json-protocol") :everyone))
        (out "  lane on json-protocol reads ~d message(s), cursor ~d~%"
             (check (length msgs) 2 "read count") cursor)
        (dolist (m msgs)
          (out "    #~d ~s ~(~a~) ~s~%" (c:message-cursor m) (c:message-topic m)
               (c:message-kind m) (c:message-text m))))
      ;; A waiter on (:lane "lane-b"): a post on another topic does not wake it.
      (let* ((after (c:board-cursor store))
             (waiter (conc:make-thread
                      (lambda ()
                        (c:wait-messages store :after after
                                               :topics '((:lane "lane-b"))
                                               :timeout 5))
                      :name "waiter")))
        (sleep 0.1)
        (c:post-message store :everyone :notice "noise" :author "lane-c")
        (sleep 0.1)
        (c:post-message store '(:lane "lane-b") :notice "cl-repo 0.30 is out" :author "lane-c")
        (let ((got (conc:join-thread waiter)))
          (out "  waiter on (:lane \"lane-b\") wakes with: ~s~%"
               (check (mapcar #'c:message-text got) '("cl-repo 0.30 is out") "wait"))))
      (multiple-value-bind (msgs cursor)
          (c:wait-messages store :after (c:board-cursor store) :timeout 0.2)
        (out "  wait with nothing new, 0.2 s timeout => ~s, cursor ~d~%"
             (check msgs nil "timeout") cursor))
      ;; Messages are data only: no functions, no arbitrary symbols.
      (handler-case (c:post-message store :everyone :notice "run this"
                                    :data (list :hook #'print))
        (type-error ()
          (check (c:board-cursor store) 5 "nothing posted")
          (out "  a message carrying a function: type-error, nothing posted (cursor ~d)~%"
               (c:board-cursor store)))))))

;;; 4. Work queue -------------------------------------------------------------

(defun demo-queue ()
  (section "4. Work queue: tasks with needs, taken once, reported"
    (let ((store (fresh-store)))
      (c:register-host store "mac" :offers '(:os "darwin" :lisp "sbcl"))
      (c:register-host store "linux" :offers '(:os "linux" :lisp "sbcl"))
      (c:post-task store "run cl-repo test on linux" "lane-a" :host "mac"
                   :item "json-protocol#12" :needs '(:os "linux"))
      (c:post-task store "bisect the macOS crash" "lane-a" :host "mac"
                   :needs '(:os "darwin"))
      (c:post-task store "proof-read the README" "lane-b" :host "mac")
      (out "  fits-p (:os \"linux\") vs linux offers: ~a~%"
           (check (c:fits-p '(:os "linux") '(:os "linux" :lisp "sbcl")) t "fits"))
      (let ((task (c:take-task store "lane-l" :host "linux")))
        (out "  lane-l on linux takes #~d ~s~%" (check (c:task-id task) 1 "linux take")
             (c:task-what task)))
      ;; Failure path 3: task 1 is taken; TAKE-NEXT-TASK gives the oldest
      ;; open task that fits this host instead.
      (handler-case (c:take-task store "lane-m" :host "mac" :id 1)
        (c:task-already-taken (e)
          (out "  lane-m asks for #1: ~a~%" (condition-text e))))
      (let ((task (handler-bind ((c:task-already-taken #'c:take-next-task))
                    (c:take-task store "lane-m" :host "mac" :id 1))))
        (out "  lane-m with take-next-task => #~d ~s~%"
             (check (c:task-id task) 2 "take-next-task") (c:task-what task)))
      ;; Only the taker may report.
      (handler-case (c:report-result store 1 "lane-m" :pass)
        (c:task-not-held (e)
          (check (c:task-not-held-taker e) "lane-l" "not-held taker")
          (out "  lane-m reports #1: ~a~%" (condition-text e))))
      (let ((task (c:report-result store 1 "lane-l" :pass
                                   :log "66 of 66 pass" :ref "agent/fix-12")))
        (out "  lane-l reports #1 => ~(~a~) ~(~a~), log ~s~%"
             (c:task-state task) (check (c:task-outcome task) :pass "outcome")
             (c:task-log task)))
      (let ((note (first (c:read-messages store :topics '((:lane "lane-a"))))))
        (out "  the asker lane-a gets a board notice: ~s~%" (c:message-data note)))
      (c:release-task store 2 "lane-m")
      (out "  lane-m releases #2; open tasks: ~{#~d~^, ~}~%"
           (check (mapcar #'c:task-id (c:list-tasks store :state :open)) '(2 3)
                  "open tasks")))))

;;; Entry point ---------------------------------------------------------------

(defun run-demos ()
  "Run every section. → T when every check matched and no section failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (demo-presence)
  (demo-reservations)
  (demo-board)
  (demo-queue)
  (progn (demo-sql-store) (demo-records) (demo-bids))
  (banner "Summary")
  (out "  ~d checks, ~d mismatches, ~d failed sections~{ (~a)~}~%"
       *checks* *mismatches* (length *failed-sections*) (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
