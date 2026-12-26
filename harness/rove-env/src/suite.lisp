(defpackage #:harness-demos-rove-env/suite
  (:use #:cl #:rove))
(in-package #:harness-demos-rove-env/suite)

(deftest greeting-from-the-environment
  (ok (equal "hello" (uiop:getenv "DEMO_GREETING")) "this process")
  (ok (search "DEMO_GREETING=hello" (uiop:run-program "env" :output :string)) "a child process"))
