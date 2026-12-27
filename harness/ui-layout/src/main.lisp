(in-package #:harness-demos-ui-layout)

(defun run-demos ()
  "Run every section. -> true when no section stopped and no check failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "~{~A ~A~^, ~}"
       (loop for name in '("ui-layout" "ui-protocol" "ui-wire" "optimize-protocol"
                           "optimize-backend-cassowary" "optimize-backend-qp"
                           "optimize-backend-osqp")
             collect name collect (system-version name)))
  (out "(~A ~A)" (lisp-implementation-type) (lisp-implementation-version))
  (section "1. A layout is data, and so is its problem" (demo-data))
  (section "2. Solved exactly: strengths give way in order" (demo-exact))
  (section "3. Content sizes" (demo-content))
  (section "4. An impossible layout, its report and its restarts" (demo-infeasible))
  (section "5. A session: resize, drag, constraints by name" (demo-session))
  (section "6. Squared wishes: exact, and good enough" (demo-squared))
  (section "7. In a headless ui-protocol run" (with-demo-log () (demo-run)))
  (section "8. The gallery by its shared names" (with-demo-log () (demo-gallery)))
  (section "9. The window's edge under the pointer" (demo-width))
  (section "10. Panes arranged by rules" (with-demo-log () (demo-rules)))
  (section "11. Two views behind a wire, each with its own layout" (demo-views))
  (out "~%== Summary ==")
  (out "~D self-check~:P, ~D mismatch~:*~[es~;~:;es~]; ~D section~:P stopped~@[: ~{~A~^, ~}~]"
       *checks* *mismatches* (length *failed-sections*) (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
